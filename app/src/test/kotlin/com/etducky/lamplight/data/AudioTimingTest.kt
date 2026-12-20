package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Test

class AudioTimingTest {
    @Test
    fun `each press moves the sound by fifty milliseconds, up to five seconds either way`() {
        assertEquals(50, nudged(0, 1))
        assertEquals(-50, nudged(0, -1))
        assertEquals(0, nudged(100, -2))
        assertEquals(5000, nudged(4950, 1))
        assertEquals(5000, nudged(5000, 1))
        assertEquals(-5000, nudged(-4950, -1))
        assertEquals(-5000, nudged(-5000, -1))
        assertEquals(4950, nudged(5000, -1))
    }

    @Test
    fun `the delay is said in words`() {
        assertEquals("Sound 1 ms later", timingLabel(1))
        assertEquals("Sound 150 ms earlier", timingLabel(-150))
        assertEquals("Sound 1 ms earlier", timingLabel(-1))
        assertEquals("Sound as recorded", timingLabel(0))
    }

    @Test
    fun `the picture's clock runs ahead by the delay and never below zero`() {
        assertEquals(1_000_000L, shiftedClockUs(1_000_000L, 0))
        assertEquals(1_050_000L, shiftedClockUs(1_000_000L, 50))
        assertEquals(950_000L, shiftedClockUs(1_000_000L, -50))
        assertEquals(0L, shiftedClockUs(50_000L, -50))
        assertEquals(1L, shiftedClockUs(50_001L, -50))
        assertEquals(0L, shiftedClockUs(10_000L, -50))
    }
}
