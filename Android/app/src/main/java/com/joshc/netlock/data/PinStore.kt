package com.joshc.netlock.data

import android.content.Context
import android.content.SharedPreferences
import android.util.Base64
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

/**
 * The parent PIN, stored as a salted SHA-256 hash in this app's private
 * preferences. Five wrong attempts lock entry, and each later run waits longer.
 */
object PinStore {
    private const val KEY_SALT = "pinSalt"
    private const val KEY_HASH = "pinHash"
    private const val KEY_FAILS = "pinFails"
    private const val KEY_UNTIL = "pinUntil"
    private const val KEY_LEVEL = "pinLevel"
    private const val KEY_RECOVERY = "pinRecoverySecret"
    private const val KEY_RECOVERY_FAILS = "pinRecoveryFails"
    private const val KEY_RECOVERY_UNTIL = "pinRecoveryUntil"

    const val MIN_LENGTH = 6
    const val MAX_LENGTH = 6

    /// Hash format: "p2$<rounds>$<base64>". A 6-digit PIN has only a million
    /// values, so a single SHA-256 round is too fast to guess if the hash leaks.
    private const val HASH_SCHEME = "p2"
    private const val HASH_ITERATIONS = 120_000

    private val lockoutDurations = longArrayOf(60_000, 300_000, 900_000, 3_600_000)

    private lateinit var prefs: SharedPreferences
    private lateinit var appContext: Context

    fun init(context: Context) {
        appContext = context.applicationContext
        prefs = context.getSharedPreferences("netlock", Context.MODE_PRIVATE)
    }

    val isSet: Boolean
        get() = prefs.getString(KEY_HASH, null) != null

    /** Milliseconds left on a lockout. An expired lockout is cleared here. */
    fun remainingMillis(): Long {
        val until = prefs.getLong(KEY_UNTIL, 0)
        if (until == 0L) return 0
        val left = until - System.currentTimeMillis()
        if (left <= 0) {
            prefs.edit().remove(KEY_UNTIL).apply()
            return 0
        }
        return left
    }

    val isLockedOut: Boolean
        get() = remainingMillis() > 0

    fun valid(pin: String): Boolean =
        pin.length in MIN_LENGTH..MAX_LENGTH && pin.all { it.isDigit() }

    fun save(pin: String): Boolean {
        if (!valid(pin)) return false
        val salt = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val hash = slowHash(pin, salt) ?: return false
        prefs.edit()
            .putString(KEY_SALT, Base64.encodeToString(salt, Base64.NO_WRAP))
            .putString(KEY_HASH, hash)
            .putInt(KEY_FAILS, 0)
            .remove(KEY_UNTIL)
            .putInt(KEY_LEVEL, 0)
            .apply()
        return true
    }

    fun verify(pin: String): Boolean {
        if (isLockedOut) return false
        val saltText = prefs.getString(KEY_SALT, null) ?: return false
        val hashText = prefs.getString(KEY_HASH, null) ?: return false
        val salt = runCatching { Base64.decode(saltText, Base64.NO_WRAP) }.getOrNull() ?: return false
        val stored = runCatching { Base64.decode(hashText.substringAfterLast('$'), Base64.NO_WRAP) }
            .getOrNull() ?: return false

        if (matches(pin, salt, hashText, stored)) {
            // An older one-round hash is replaced with the slow hash now.
            if (!hashText.startsWith(HASH_SCHEME + "$")) save(pin)
            prefs.edit()
                .putInt(KEY_FAILS, 0)
                .remove(KEY_UNTIL)
                .putInt(KEY_LEVEL, 0)
                .apply()
            return true
        }

        val fails = prefs.getInt(KEY_FAILS, 0) + 1
        if (fails >= 5) {
            val level = prefs.getInt(KEY_LEVEL, 0)
            val wait = lockoutDurations[level.coerceAtMost(lockoutDurations.size - 1)]
            prefs.edit()
                .putInt(KEY_FAILS, 0)
                .putInt(KEY_LEVEL, level + 1)
                .putLong(KEY_UNTIL, System.currentTimeMillis() + wait)
                .apply()
        } else {
            prefs.edit().putInt(KEY_FAILS, fails).apply()
        }
        return false
    }

    fun remove() {
        prefs.edit()
            .remove(KEY_HASH)
            .remove(KEY_SALT)
            .remove(KEY_FAILS)
            .remove(KEY_UNTIL)
            .remove(KEY_LEVEL)
            .apply()
    }

    // MARK: - Authenticator recovery

    val hasRecovery: Boolean
        get() = recoverySecret() != null

    fun recoverySecret(): String? = SecretStore.get(appContext, "netlock", KEY_RECOVERY)

    /** Turns on recovery, and clears any half-finished attempts. */
    fun enableRecovery(secret: String) {
        SecretStore.put(appContext, "netlock", KEY_RECOVERY, secret)
        prefs.edit()
            .putInt(KEY_RECOVERY_FAILS, 0)
            .remove(KEY_RECOVERY_UNTIL)
            .apply()
    }

    fun clearRecovery() {
        SecretStore.remove(appContext, "netlock", KEY_RECOVERY)
        prefs.edit()
            .remove(KEY_RECOVERY_FAILS)
            .remove(KEY_RECOVERY_UNTIL)
            .apply()
    }

    fun recoveryLockedMillis(): Long {
        val until = prefs.getLong(KEY_RECOVERY_UNTIL, 0)
        if (until == 0L) return 0
        val left = until - System.currentTimeMillis()
        if (left <= 0) {
            prefs.edit().remove(KEY_RECOVERY_UNTIL).apply()
            return 0
        }
        return left
    }

    /**
     * Clears the PIN with a code from the parent's authenticator app. This works
     * while the PIN itself is locked, otherwise a parent could be shut out. Five
     * wrong codes lock recovery on their own for a minute.
     */
    fun recoverWithCode(code: String): Boolean {
        if (recoveryLockedMillis() > 0) return false
        val secret = recoverySecret() ?: return false

        if (!Totp.verify(secret, code)) {
            val fails = prefs.getInt(KEY_RECOVERY_FAILS, 0) + 1
            if (fails >= 5) {
                prefs.edit()
                    .putInt(KEY_RECOVERY_FAILS, 0)
                    .putLong(KEY_RECOVERY_UNTIL, System.currentTimeMillis() + 60_000)
                    .apply()
            } else {
                prefs.edit().putInt(KEY_RECOVERY_FAILS, fails).apply()
            }
            return false
        }

        remove()
        clearRecovery()
        return true
    }

    private fun digest(pin: String, salt: ByteArray): ByteArray {
        val hash = MessageDigest.getInstance("SHA-256")
        hash.update(salt)
        hash.update(pin.toByteArray())
        return hash.digest()
    }

    /// PBKDF2 with HMAC-SHA256, stored as "p2$rounds$base64".
    private fun slowHash(pin: String, salt: ByteArray): String? {
        return try {
            val spec = PBEKeySpec(pin.toCharArray(), salt, HASH_ITERATIONS, 256)
            val key = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
                .generateSecret(spec)
                .encoded
            HASH_SCHEME + "$" + HASH_ITERATIONS + "$" + Base64.encodeToString(key, Base64.NO_WRAP)
        } catch (_: Exception) {
            null
        }
    }

    private fun matches(pin: String, salt: ByteArray, hashText: String, stored: ByteArray): Boolean {
        if (hashText.startsWith(HASH_SCHEME + "$")) {
            val parts = hashText.split('$')
            val rounds = parts.getOrNull(1)?.toIntOrNull() ?: return false
            if (rounds < 1) return false
            return try {
                val spec = PBEKeySpec(pin.toCharArray(), salt, rounds, 256)
                val actual = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
                    .generateSecret(spec)
                    .encoded
                constantTimeEquals(actual, stored)
            } catch (_: Exception) {
                false
            }
        }
        // Older builds stored one SHA-256 round.
        return constantTimeEquals(digest(pin, salt), stored)
    }

    private fun constantTimeEquals(left: ByteArray, right: ByteArray): Boolean {
        if (left.size != right.size) return false
        var difference = 0
        for (index in left.indices) {
            difference = difference or (left[index].toInt() xor right[index].toInt())
        }
        return difference == 0
    }
}
