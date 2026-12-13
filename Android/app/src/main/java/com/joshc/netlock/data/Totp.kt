package com.joshc.netlock.data

import java.io.ByteArrayOutputStream
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * Time-based one-time codes (RFC 6238) for the parent's authenticator app.
 *
 * A six-digit code from Google Authenticator, Authy or any other TOTP app can
 * clear the parent PIN when it has been forgotten. The secret is 160 random
 * bits, shown once as Base32 text and as an `otpauth://` link.
 */
object Totp {
    private const val ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
    private const val PERIOD = 30_000L
    private const val DIGITS = 6
    private const val MODULUS = 1_000_000

    /** A new Base32 secret from 20 random bytes, which is 32 characters. */
    fun newSecret(): String {
        val bytes = ByteArray(20).also { java.security.SecureRandom().nextBytes(it) }
        return encode(bytes)
    }

    /** The link an authenticator app reads, or that the parent types in. */
    fun uri(secret: String, account: String = "parent"): String =
        "otpauth://totp/Netlock:$account?secret=$secret&issuer=Netlock" +
            "&algorithm=SHA1&digits=6&period=30"

    /** The code for one moment, or null when the secret is not valid Base32. */
    fun code(secret: String, millis: Long): String? {
        val key = decode(secret) ?: return null
        if (key.isEmpty()) return null

        val step = millis / PERIOD
        val message = ByteArray(8) { index ->
            ((step shr (56 - 8 * index)) and 0xFF).toByte()
        }
        val mac = Mac.getInstance("HmacSHA1")
        mac.init(SecretKeySpec(key, "HmacSHA1"))
        val hash = mac.doFinal(message)

        val offset = hash[hash.size - 1].toInt() and 0x0F
        val binary = ((hash[offset].toInt() and 0x7F) shl 24) or
            ((hash[offset + 1].toInt() and 0xFF) shl 16) or
            ((hash[offset + 2].toInt() and 0xFF) shl 8) or
            (hash[offset + 3].toInt() and 0xFF)
        return (binary % MODULUS).toString().padStart(DIGITS, '0')
    }

    /**
     * True when the code matches the previous, current or next step. The window
     * is one step each way, so a slow tap or a clock a few seconds off still works.
     */
    fun verify(secret: String, code: String, millis: Long = System.currentTimeMillis()): Boolean {
        val entered = code.filter { it.isDigit() }
        if (entered.length != DIGITS) return false
        val step = millis / PERIOD
        for (offset in -1L..1L) {
            val candidate = code(secret, (step + offset) * PERIOD) ?: return false
            if (candidate == entered) return true
        }
        return false
    }

    private fun encode(bytes: ByteArray): String {
        val out = StringBuilder()
        var buffer = 0
        var bits = 0
        for (byte in bytes) {
            buffer = (buffer shl 8) or (byte.toInt() and 0xFF)
            bits += 8
            while (bits >= 5) {
                out.append(ALPHABET[(buffer shr (bits - 5)) and 0x1F])
                bits -= 5
            }
        }
        if (bits > 0) {
            out.append(ALPHABET[(buffer shl (5 - bits)) and 0x1F])
        }
        return out.toString()
    }

    private fun decode(text: String): ByteArray? {
        val cleaned = text.trim().replace(" ", "").uppercase()
        if (cleaned.isEmpty()) return null

        val out = ByteArrayOutputStream()
        var buffer = 0
        var bits = 0
        for (char in cleaned) {
            val value = ALPHABET.indexOf(char)
            if (value < 0) return null
            buffer = (buffer shl 5) or value
            bits += 5
            if (bits >= 8) {
                out.write((buffer shr (bits - 8)) and 0xFF)
                bits -= 8
            }
        }
        return out.toByteArray()
    }
}
