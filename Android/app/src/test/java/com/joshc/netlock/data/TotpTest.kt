package com.joshc.netlock.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TotpTest {

    /** RFC 6238 appendix B, SHA-1 column, cut to six digits. */
    private val secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"

    @Test
    fun matchesTheRfcVectors() {
        assertEquals("287082", Totp.code(secret, 59_000))
        assertEquals("081804", Totp.code(secret, 1_111_111_109_000))
        assertEquals("050471", Totp.code(secret, 1_111_111_111_000))
        assertEquals("005924", Totp.code(secret, 1_234_567_890_000))
        assertEquals("279037", Totp.code(secret, 2_000_000_000_000))
    }

    @Test
    fun acceptsTheStepOnEitherSide() {
        val now = 1_111_111_109_000
        val code = Totp.code(secret, now)!!
        assertTrue(Totp.verify(secret, code, now))
        assertTrue(Totp.verify(secret, code, now + 30_000))
        assertTrue(Totp.verify(secret, code, now - 30_000))
        assertFalse(Totp.verify(secret, code, now + 90_000))
    }

    @Test
    fun rejectsWrongAndMalformedCodes() {
        assertFalse(Totp.verify(secret, "000000", 1_111_111_109_000))
        assertFalse(Totp.verify(secret, "12345", 1_111_111_109_000))
        assertFalse(Totp.verify(secret, "abcdef", 1_111_111_109_000))
    }

    @Test
    fun ignoresSpacesAndHiddenCharacters() {
        val now = 1_234_567_890_000
        val code = Totp.code(secret, now)!!
        assertTrue(Totp.verify(secret, " 005 924 ", now))
        assertTrue(Totp.verify(secret, "\u200B005924", now))
    }

    @Test
    fun newSecretIs32Base32Characters() {
        val secret = Totp.newSecret()
        assertEquals(32, secret.length)
        assertTrue(secret.all { it in "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567" })
    }

    @Test
    fun uriCarriesTheSecretAndIssuer() {
        val uri = Totp.uri(secret)
        assertTrue(uri.startsWith("otpauth://totp/Netlock:parent?"))
        assertTrue(uri.contains("secret=$secret"))
        assertTrue(uri.contains("issuer=Netlock"))
    }

    @Test
    fun badSecretGivesNoCode() {
        assertEquals(null, Totp.code("not-base32!", 59_000))
    }
}
