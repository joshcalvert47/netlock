package com.joshc.netlock.data

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PinStoreTest {

    @Test
    fun acceptsFourToEightDigits() {
        assertTrue(PinStore.valid("1234"))
        assertTrue(PinStore.valid("12345678"))
    }

    @Test
    fun rejectsShortLongAndNonDigitPins() {
        assertFalse(PinStore.valid("123"))
        assertFalse(PinStore.valid("123456789"))
        assertFalse(PinStore.valid("12a4"))
        assertFalse(PinStore.valid(""))
    }
}
