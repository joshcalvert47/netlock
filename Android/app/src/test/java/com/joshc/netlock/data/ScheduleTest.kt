package com.joshc.netlock.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId

class ScheduleTest {

    private val zone = ZoneId.systemDefault()
    private val daytime = 9 * 60 to 15 * 60
    private val overnight = 21 * 60 to 7 * 60

    @Test
    fun aWindowThatCrossesMidnightCoversBothSides() {
        assertTrue(Schedule.inQuietWindow(overnight.first, overnight.second, true, at(22, 0)))
        assertTrue(Schedule.inQuietWindow(overnight.first, overnight.second, true, at(3, 30)))
        assertFalse(Schedule.inQuietWindow(overnight.first, overnight.second, true, at(12, 0)))
    }

    @Test
    fun nextTransitionIsTheNextOpeningOrClosing() {
        assertEquals(at(21, 0), Schedule.nextTransition(overnight.first, overnight.second, true, at(12, 0)))
        assertEquals(at(7, 0) + DAY, Schedule.nextTransition(overnight.first, overnight.second, true, at(22, 0)))
        assertEquals(at(7, 0), Schedule.nextTransition(overnight.first, overnight.second, true, at(3, 0)))
    }

    @Test
    fun aDaytimeWindowStaysInsideOneDay() {
        assertTrue(Schedule.inQuietWindow(daytime.first, daytime.second, true, at(10, 0)))
        assertFalse(Schedule.inQuietWindow(daytime.first, daytime.second, true, at(20, 0)))
        assertEquals(
            at(9, 0) + DAY,
            Schedule.nextTransition(daytime.first, daytime.second, true, at(20, 0))
        )
    }

    @Test
    fun anEqualPairMeansNoWindow() {
        assertFalse(Schedule.inQuietWindow(600, 600, true, at(10, 0)))
        assertNull(Schedule.nextTransition(600, 600, true, at(10, 0)))
    }

    @Test
    fun aDisabledScheduleDoesNothing() {
        assertFalse(Schedule.inQuietWindow(overnight.first, overnight.second, false, at(23, 0)))
        assertNull(Schedule.nextTransition(overnight.first, overnight.second, false, at(23, 0)))
    }

    private fun at(hour: Int, minute: Int): Long =
        LocalDateTime.of(2026, 12, 13, hour, minute).atZone(zone).toInstant().toEpochMilli()

    private companion object {
        const val DAY = 24L * 60 * 60 * 1000
    }
}
