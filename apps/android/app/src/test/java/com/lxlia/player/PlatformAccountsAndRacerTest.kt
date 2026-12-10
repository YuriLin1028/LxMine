package com.lxlia.player

import com.lxlia.player.lx.AccountPlaybackResolver
import com.lxlia.player.lx.LxPlaybackResolver
import com.lxlia.player.lx.PlatformAccountRecord
import com.lxlia.player.lx.PlatformAccountsService
import com.lxlia.player.lx.PlaybackRacer
import com.lxlia.player.lx.ResolvedPlaybackHit
import com.lxlia.player.model.Song
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PlatformAccountsAndRacerTest {
    private val sampleWy = Song(id = "1001", name = "夜曲", singer = "周杰伦", source = "wy", durationMs = 220_000L)
    private val sampleHw = Song(id = "hw-99", name = "晴天", singer = "周杰伦", source = "hw", durationMs = 269_000L)

    @Test
    fun vipAccountWinsOverFasterLxWithinGrace() = runBlocking {
        val hit = PlaybackRacer.raceAccountAndLx(
            song = sampleWy,
            quality = "flac",
            vipGraceMs = 450L,
            accountResolver = object : AccountPlaybackResolver {
                override fun isLoggedIn(platform: String) = platform == "wy"
                override fun isVip(platform: String) = platform == "wy"
                override fun vipPlatforms() = listOf("wy")
                override suspend fun resolveNative(platform: String, song: Song, quality: String, excludeUrls: List<String>, forceResolve: Boolean): ResolvedPlaybackHit {
                    delay(80)
                    return ResolvedPlaybackHit(url = "https://cdn.163.com/vip.flac", origin = "account", sourceId = "account:wy", sourceName = "网易云音乐会员账号")
                }
                override suspend fun resolveCrossPlatform(platforms: List<String>, song: Song, quality: String, excludeUrls: List<String>, forceResolve: Boolean): ResolvedPlaybackHit? = null
            },
            lxResolver = object : LxPlaybackResolver {
                override fun hasSources() = true
                override suspend fun resolve(song: Song, quality: String, excludeSourceIds: List<String>, excludeUrls: List<String>, raceAll: Boolean, forceResolve: Boolean, preferCrossPlatform: Boolean): ResolvedPlaybackHit {
                    delay(20)
                    return ResolvedPlaybackHit(url = "https://lx.example/a.mp3", origin = "lx", sourceId = "lx-1", sourceName = "LX源")
                }
            },
        )
        assertEquals("account", hit.origin)
        assertEquals("account:wy", hit.sourceId)
    }

    @Test
    fun vipAccountFailureFallsBackToAlreadyRacingLxImmediately() = runBlocking {
        val start = System.currentTimeMillis()
        val hit = PlaybackRacer.raceAccountAndLx(
            song = sampleWy,
            quality = "flac",
            vipGraceMs = 1500L,
            accountResolver = object : AccountPlaybackResolver {
                override fun isLoggedIn(platform: String) = platform == "wy"
                override fun isVip(platform: String) = platform == "wy"
                override fun vipPlatforms() = listOf("wy")
                override suspend fun resolveNative(platform: String, song: Song, quality: String, excludeUrls: List<String>, forceResolve: Boolean): ResolvedPlaybackHit? {
                    delay(45)
                    return null
                }
                override suspend fun resolveCrossPlatform(platforms: List<String>, song: Song, quality: String, excludeUrls: List<String>, forceResolve: Boolean): ResolvedPlaybackHit? = null
            },
            lxResolver = object : LxPlaybackResolver {
                override fun hasSources() = true
                override suspend fun resolve(song: Song, quality: String, excludeSourceIds: List<String>, excludeUrls: List<String>, raceAll: Boolean, forceResolve: Boolean, preferCrossPlatform: Boolean): ResolvedPlaybackHit {
                    delay(25)
                    return ResolvedPlaybackHit(url = "https://lx.example/fb.mp3", origin = "lx", sourceId = "lx-1")
                }
            },
        )
        val elapsed = System.currentTimeMillis() - start
        assertEquals("lx", hit.origin)
        assertTrue("Fallback should settle immediately upon account failure, got ${elapsed}ms", elapsed < 500L)
    }

    @Test
    fun nonVipOrdinaryAccountRacesHeadToHeadWithLxZeroGrace() = runBlocking {
        val start = System.currentTimeMillis()
        val hit = PlaybackRacer.raceAccountAndLx(
            song = sampleWy,
            quality = "320k",
            vipGraceMs = 2000L,
            accountResolver = object : AccountPlaybackResolver {
                override fun isLoggedIn(platform: String) = platform == "wy"
                override fun isVip(platform: String) = false
                override fun vipPlatforms() = emptyList<String>()
                override suspend fun resolveNative(platform: String, song: Song, quality: String, excludeUrls: List<String>, forceResolve: Boolean): ResolvedPlaybackHit? {
                    delay(600)
                    return null
                }
                override suspend fun resolveCrossPlatform(platforms: List<String>, song: Song, quality: String, excludeUrls: List<String>, forceResolve: Boolean): ResolvedPlaybackHit? = null
            },
            lxResolver = object : LxPlaybackResolver {
                override fun hasSources() = true
                override suspend fun resolve(song: Song, quality: String, excludeSourceIds: List<String>, excludeUrls: List<String>, raceAll: Boolean, forceResolve: Boolean, preferCrossPlatform: Boolean): ResolvedPlaybackHit {
                    delay(20)
                    return ResolvedPlaybackHit(url = "https://lx.example/nonvip.mp3", origin = "lx", sourceId = "lx-1")
                }
            },
        )
        val elapsed = System.currentTimeMillis() - start
        assertEquals("lx", hit.origin)
        assertTrue("Non-VIP should not wait VIP grace, got ${elapsed}ms", elapsed < 350L)
    }

    @Test
    fun huaweiTrackMatchesCrossPlatformQqVip() = runBlocking {
        val hit = PlaybackRacer.raceAccountAndLx(
            song = sampleHw,
            quality = "flac",
            vipGraceMs = 300L,
            accountResolver = object : AccountPlaybackResolver {
                override fun isLoggedIn(platform: String) = platform == "tx"
                override fun isVip(platform: String) = platform == "tx"
                override fun vipPlatforms() = listOf("tx")
                override suspend fun resolveNative(platform: String, song: Song, quality: String, excludeUrls: List<String>, forceResolve: Boolean): ResolvedPlaybackHit? = null
                override suspend fun resolveCrossPlatform(platforms: List<String>, song: Song, quality: String, excludeUrls: List<String>, forceResolve: Boolean): ResolvedPlaybackHit {
                    assertEquals(listOf("tx"), platforms)
                    delay(35)
                    return ResolvedPlaybackHit(url = "https://stream.qqmusic.qq.com/vip.flac", origin = "account", sourceId = "account:tx", switched = true)
                }
            },
            lxResolver = object : LxPlaybackResolver {
                override fun hasSources() = true
                override suspend fun resolve(song: Song, quality: String, excludeSourceIds: List<String>, excludeUrls: List<String>, raceAll: Boolean, forceResolve: Boolean, preferCrossPlatform: Boolean): ResolvedPlaybackHit {
                    delay(15)
                    return ResolvedPlaybackHit(url = "https://lx.example/hw.mp3", origin = "lx", sourceId = "lx-1")
                }
            },
        )
        assertEquals("account", hit.origin)
        assertEquals("account:tx", hit.sourceId)
    }

    @Test
    fun strictMembershipEntitlementBoundaries() {
        val now = 1_800_000_000_000L
        assertFalse(PlatformAccountsService.isEntitledVip(PlatformAccountRecord("wy", "网易云", loggedIn = true, playbackReady = true, isVip = true, membershipVerified = false), now))
        assertFalse(PlatformAccountsService.isEntitledVip(PlatformAccountRecord("tx", "QQ", loggedIn = true, playbackReady = false, isVip = true, membershipVerified = true), now))
        assertFalse(PlatformAccountsService.isEntitledVip(PlatformAccountRecord("kg", "酷狗", loggedIn = true, playbackReady = true, isVip = true, membershipVerified = true, expiresAt = now - 1000L), now))
        assertTrue(PlatformAccountsService.isEntitledVip(PlatformAccountRecord("wy", "网易云", loggedIn = true, playbackReady = true, isVip = true, membershipVerified = true, expiresAt = now + 60_000L), now))

        val expiredWy = PlatformAccountsService.evaluateNeteaseMembership(
            profile = JSONObject().put("userId", 1L).put("vipType", 11),
            account = JSONObject(),
            vipJson = JSONObject().put("data", JSONObject().put("associator", JSONObject().put("vipLevel", 5).put("expireTime", now - 5000L))),
            now = now,
        )
        assertFalse(expiredWy.isVip)

        val qqVip = PlatformAccountsService.evaluateQQVipResponse(
            vipNode = JSONObject().put("data", JSONObject().put("map_uin_vip", JSONObject().put("12345", JSONObject().put("is_vip", 1).put("vip_end_time", (now + 86_400_000L) / 1000L)))),
            uin = "12345",
            playbackReady = true,
            now = now,
        )
        assertTrue(qqVip.isVip)
        assertEquals("绿钻会员", qqVip.vipLabel)

        val kgSvip = PlatformAccountsService.evaluateKugouRolePayload(
            json = JSONObject().put("data", JSONObject().put("role", 11).put("vip_end_time", (now + 86_400_000L) / 1000L)),
            playbackReady = true,
            now = now,
        )
        assertTrue(kgSvip.isVip)
        assertTrue(kgSvip.isSvip)
        assertEquals("酷狗 SVIP", kgSvip.vipLabel)

        val kgEmpty = PlatformAccountsService.evaluateKugouRolePayload(
            json = JSONObject().put("data", JSONObject()),
            playbackReady = true,
            now = now,
        )
        assertFalse(kgEmpty.isVip)
        assertFalse(kgEmpty.membershipKnown)
    }

    @Test
    fun huaweiExpiryPreviewAndHummingRecognizerWork() {
        assertTrue(com.lxlia.player.lx.HuaweiMusicService.isAuthExpiredError(200, "990006", ""))
        assertTrue(com.lxlia.player.lx.HuaweiMusicService.isAuthExpiredError(200, "000001", "User Authenticate failed : User token expired!"))
        assertTrue(com.lxlia.player.lx.HuaweiMusicService.isPreviewPlayback(JSONObject().put("auditionTime", 60000), "https://cdn.dbankcdn.cn/full.flac"))
        assertTrue(com.lxlia.player.lx.HuaweiMusicService.isPreviewPlayback(null, "https://xz.tingmall.com/preview/demo-64K-FTD-P.mp3"))
        assertFalse(com.lxlia.player.lx.HuaweiMusicService.isPreviewPlayback(JSONObject(), "https://cdn.dbankcdn.cn/audio/full.flac"))

        // 200001 is no-copyright, MUST NOT trigger auth-expired session kickout
        assertFalse(com.lxlia.player.lx.HuaweiMusicService.isAuthExpiredError(200, "200001", "Content not exist or unavailable due to copyright issue!"))
    }

    @Test
    fun preferredBucketPinsQualitySwitchToActiveChannel() = runBlocking {
        var accCalls = 0
        var lxCalls = 0
        val lxHit = PlaybackRacer.raceAccountAndLx(
            song = sampleWy,
            quality = "flac",
            preferredBucket = "lx",
            qualityPrefs = mapOf("wy" to "jymaster", "lx" to "flac24bit"),
            accountResolver = object : AccountPlaybackResolver {
                override fun isLoggedIn(platform: String) = true
                override fun isVip(platform: String) = true
                override fun vipPlatforms() = listOf("wy", "hw")
                override suspend fun resolveNative(platform: String, song: Song, quality: String, excludeUrls: List<String>, forceResolve: Boolean): ResolvedPlaybackHit {
                    accCalls++
                    return ResolvedPlaybackHit(url = "https://wy.example/m.flac", origin = "account", sourceId = "account:wy")
                }
                override suspend fun resolveCrossPlatform(platforms: List<String>, song: Song, quality: String, excludeUrls: List<String>, forceResolve: Boolean): ResolvedPlaybackHit {
                    accCalls++
                    return ResolvedPlaybackHit(url = "https://hw.example/s.flac", origin = "account", sourceId = "account:hw")
                }
            },
            lxResolver = object : LxPlaybackResolver {
                override fun hasSources() = true
                override suspend fun resolve(song: Song, quality: String, excludeSourceIds: List<String>, excludeUrls: List<String>, raceAll: Boolean, forceResolve: Boolean, preferCrossPlatform: Boolean): ResolvedPlaybackHit {
                    lxCalls++
                    assertEquals("flac24bit", quality)
                    return ResolvedPlaybackHit(url = "https://lx.example/hires.flac", origin = "lx", sourceId = "lx-1")
                }
            },
        )
        assertEquals("lx", lxHit.origin)
        assertEquals(1, lxCalls)
        assertEquals(0, accCalls)
    }

    @Test
    fun softwareAudioFxProcessorHandles16Bit24Bit32BitAndFloatPcm() {
        val encodings = listOf(
            androidx.media3.common.C.ENCODING_PCM_16BIT,
            androidx.media3.common.C.ENCODING_PCM_24BIT,
            androidx.media3.common.C.ENCODING_PCM_32BIT,
            androidx.media3.common.C.ENCODING_PCM_FLOAT,
        )
        val sr = 44100
        val frames = 2048
        fun makeInputBuffer(encoding: Int, freqHz: Double): java.nio.ByteBuffer {
            val bps = when (encoding) {
                androidx.media3.common.C.ENCODING_PCM_16BIT -> 2
                androidx.media3.common.C.ENCODING_PCM_24BIT -> 3
                else -> 4
            }
            val buf = java.nio.ByteBuffer.allocateDirect(frames * 2 * bps).order(java.nio.ByteOrder.LITTLE_ENDIAN)
            for (i in 0 until frames) {
                val sample = 0.25 * kotlin.math.sin(2.0 * Math.PI * freqHz * i / sr)
                repeat(2) {
                    when (encoding) {
                        androidx.media3.common.C.ENCODING_PCM_16BIT -> buf.putShort((sample * 32767.0).toInt().toShort())
                        androidx.media3.common.C.ENCODING_PCM_24BIT -> {
                            val v = (sample * 8388607.0).toInt()
                            buf.put((v and 0xFF).toByte())
                            buf.put(((v shr 8) and 0xFF).toByte())
                            buf.put(((v shr 16) and 0xFF).toByte())
                        }
                        androidx.media3.common.C.ENCODING_PCM_32BIT -> buf.putInt((sample * 2147483647.0).toInt())
                        androidx.media3.common.C.ENCODING_PCM_FLOAT -> buf.putFloat(sample.toFloat())
                    }
                }
            }
            buf.flip()
            return buf
        }
        fun rmsOf(out: java.nio.ByteBuffer): Double {
            var sum = 0.0
            var count = 0
            while (out.remaining() >= 2) {
                val s = out.short.toDouble() / 32768.0
                if (count >= 512) sum += s * s
                count++
            }
            val n = (count - 512).coerceAtLeast(1)
            return kotlin.math.sqrt(sum / n)
        }

        for (enc in encodings) {
            val procOff = com.lxlia.player.audio.SoftwareAudioFxProcessor()
            val fmtOff = procOff.configure(androidx.media3.common.audio.AudioProcessor.AudioFormat(sr, 2, enc))
            assertEquals("Encoding $enc must be accepted and output S16", androidx.media3.common.C.ENCODING_PCM_16BIT, fmtOff.encoding)
            procOff.flush()
            procOff.updateConfig(com.lxlia.player.audio.AudioFxConfig(preset = "off"))
            procOff.queueInput(makeInputBuffer(enc, 75.0))
            val offRms = rmsOf(procOff.output)

            val procBass = com.lxlia.player.audio.SoftwareAudioFxProcessor()
            procBass.configure(androidx.media3.common.audio.AudioProcessor.AudioFormat(sr, 2, enc))
            procBass.flush()
            procBass.updateConfig(com.lxlia.player.audio.AudioFxConfig(preset = "bass"))
            procBass.queueInput(makeInputBuffer(enc, 75.0))
            val bassRms = rmsOf(procBass.output)

            val gainDb = 20.0 * kotlin.math.log10((bassRms / offRms.coerceAtLeast(1e-9)).coerceAtLeast(1e-9))
            assertTrue("Encoding $enc bass preset must measurably boost 75Hz (got ${gainDb}dB)", gainDb > 4.0)
        }
    }
}
