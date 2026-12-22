package com.lxlia.player

import com.lxlia.player.audio.HuaweiSpatialOutput
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HuaweiSpatialOutputTest {
    @Test fun onlySupportedActiveHeadphones() {
        for (name in listOf("HUAWEI FreeBuds Pro 4", "FreeClip 2", "FreeBuds 7i")) {
            assertTrue(HuaweiSpatialOutput.accepts(name, true, true))
            assertFalse(HuaweiSpatialOutput.accepts(name, false, true))
            assertFalse(HuaweiSpatialOutput.accepts(name, true, false))
        }
        for (name in listOf("FreeBuds 5i", "FreeBuds Pro", "车机", "")) {
            assertFalse(HuaweiSpatialOutput.accepts(name, true, true))
        }
    }
}
