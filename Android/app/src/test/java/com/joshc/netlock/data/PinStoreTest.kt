package com.joshc.netlock.data

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PinStoreTest {

    @Test
    fun acceptsSixDigits() {
        assertTrue(PinStore.valid("123456"))
    }

    @Test
    fun rejectsShortLongAndNonDigitPins() {
        assertFalse(PinStore.valid("1234"))
        assertFalse(PinStore.valid("12345678"))
        assertFalse(PinStore.valid("12a456"))
        assertFalse(PinStore.valid(""))
    }
}
