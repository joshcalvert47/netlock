package com.joshc.netlock.data

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Stores a small secret (a family token, child secret or recovery secret) in
 * SharedPreferences, encrypted with an AES-GCM key held in the Android Keystore.
 * The key never leaves the Keystore. If encryption fails, nothing is written.
 */
object SecretStore {
    private const val KEYSTORE = "AndroidKeyStore"
    private const val KEY_ALIAS = "netlock_secrets"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val IV_BYTES = 12
    private const val TAG_BITS = 128

    private fun key(): SecretKey? {
        return try {
            val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
            val existing = store.getKey(KEY_ALIAS, null) as? SecretKey
            if (existing != null) return existing
            val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
            generator.init(
                KeyGenParameterSpec.Builder(
                    KEY_ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build()
            )
            generator.generateKey()
        } catch (_: Exception) {
            null
        }
    }

    fun put(context: Context, prefsName: String, key: String, value: String?) {
        val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
        if (value == null) {
            prefs.edit().remove(key).apply()
            return
        }
        try {
            val secretKey = key() ?: return
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, secretKey)
            val encrypted = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
            val packed = cipher.iv + encrypted
            prefs.edit()
                .putString(key, Base64.encodeToString(packed, Base64.NO_WRAP))
                .apply()
        } catch (_: Exception) {
            // Do not fall back to plain text.
            prefs.edit().remove(key).apply()
        }
    }

    fun get(context: Context, prefsName: String, key: String): String? {
        val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
        val stored = prefs.getString(key, null) ?: return null
        val packed = try {
            Base64.decode(stored, Base64.NO_WRAP)
        } catch (_: Exception) {
            // Older builds stored this value as plain text. Encrypt it now.
            put(context, prefsName, key, stored)
            return stored
        }
        if (packed.size <= IV_BYTES) return null
        return try {
            val secretKey = key() ?: return null
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(
                Cipher.DECRYPT_MODE,
                secretKey,
                GCMParameterSpec(TAG_BITS, packed, 0, IV_BYTES)
            )
            String(cipher.doFinal(packed, IV_BYTES, packed.size - IV_BYTES), Charsets.UTF_8)
        } catch (_: Exception) {
            // A damaged value or a missing Keystore key must not be used as a
            // token. Return nothing so the app asks the parent to sign in.
            null
        }
    }

    fun remove(context: Context, prefsName: String, key: String) {
        context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            .edit()
            .remove(key)
            .apply()
    }
}
