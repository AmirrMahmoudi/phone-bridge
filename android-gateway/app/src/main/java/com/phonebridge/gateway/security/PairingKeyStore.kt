package com.phonebridge.gateway.security

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Stores the shared pairing key encrypted by a non-exportable Android Keystore key. */
class PairingKeyStore(context: android.content.Context) {
    private val preferences = context.applicationContext.getSharedPreferences(PREFERENCES, android.content.Context.MODE_PRIVATE)
    private val lock = Any()

    companion object {
        private const val PREFERENCES = "phonebridge_pairing"
        private const val KEY_ALIAS = "phonebridge_pairing_wrap_v1"
        private const val KEY_IV = "pairing_iv"
        private const val KEY_CIPHERTEXT = "pairing_ciphertext"
        private const val KEY_PREFIX = "sequence_"
        private const val GCM_TAG_BITS = 128
        private const val PAIRING_KEY_BYTES = 32
    }

    fun generatePairingCode(): String = synchronized(lock) {
        val key = ByteArray(PAIRING_KEY_BYTES).also(SecureRandom()::nextBytes)
        storeKey(key)
        Base64.encodeToString(key, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)
    }

    fun loadPairingKey(): ByteArray? = synchronized(lock) {
        val ivText = preferences.getString(KEY_IV, null) ?: return null
        val ciphertextText = preferences.getString(KEY_CIPHERTEXT, null) ?: return null
        try {
            val iv = Base64.decode(ivText, Base64.NO_WRAP)
            val ciphertext = Base64.decode(ciphertextText, Base64.NO_WRAP)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, wrappingKey(), GCMParameterSpec(GCM_TAG_BITS, iv))
            cipher.doFinal(ciphertext).takeIf { it.size == PAIRING_KEY_BYTES }
        } catch (_: Exception) {
            null
        }
    }

    fun hasPairingKey(): Boolean = loadPairingKey() != null

    fun nextSequence(direction: String): Long = synchronized(lock) {
        val name = sequenceKey("tx", direction)
        val next = preferences.getLong(name, 0L) + 1L
        check(preferences.edit().putLong(name, next).commit()) { "Could not persist BLE send sequence" }
        next
    }

    fun lastReceivedSequence(direction: String): Long = synchronized(lock) {
        preferences.getLong(sequenceKey("rx", direction), 0L)
    }

    fun recordReceivedSequence(direction: String, sequence: Long): Boolean = synchronized(lock) {
        val name = sequenceKey("rx", direction)
        if (sequence <= preferences.getLong(name, 0L)) return false
        preferences.edit().putLong(name, sequence).commit()
    }

    private fun storeKey(key: ByteArray) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, wrappingKey())
        val ciphertext = cipher.doFinal(key)
        val committed = preferences.edit()
            .putString(KEY_IV, Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
            .putString(KEY_CIPHERTEXT, Base64.encodeToString(ciphertext, Base64.NO_WRAP))
            .remove(sequenceKey("tx", "i2a"))
            .remove(sequenceKey("rx", "i2a"))
            .remove(sequenceKey("tx", "a2i"))
            .remove(sequenceKey("rx", "a2i"))
            .commit()
        check(committed) { "Could not save pairing key" }
    }

    private fun sequenceKey(flow: String, direction: String): String = "$KEY_PREFIX${flow}_$direction"

    private fun wrappingKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (keyStore.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .build()
        )
        return generator.generateKey()
    }
}
