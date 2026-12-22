package com.lxlia.player

import com.lxlia.player.lx.LanDevice
import com.lxlia.player.lx.LanPlaybackSummary
import com.lxlia.player.ui.handoffNoticeKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class HandoffNoticeTest {
    private val song = LanPlaybackSummary(1, "wy:123", "wy", "123", "测试", "歌手", playing = true)
    private val a = LanDevice("a", "电脑", "windows", "127.0.0.1", 1, 0, playback = song)
    private val b = a.copy(id = "b")

    @Test fun heartbeatsAndDiscoveryOrderDoNotRepublish() {
        val moved = a.copy(playback = song.copy(rev = 9, positionMs = 9510))
        assertEquals(handoffNoticeKey(listOf(a, b)), handoffNoticeKey(listOf(b, moved)))
    }

    @Test fun oldActionsDoNotMatchOtherDevicesTracksOrStates() {
        val key = handoffNoticeKey(listOf(a))
        for (other in listOf(b, a.copy(playback = song.copy(playing = false)),
            a.copy(playback = song.copy(songKey = "wy:124")), a.copy(playback = null))) {
            assertNotEquals(key, handoffNoticeKey(listOf(other)))
        }
        assertNotEquals(key, handoffNoticeKey(listOf(a,b)))
    }
}
