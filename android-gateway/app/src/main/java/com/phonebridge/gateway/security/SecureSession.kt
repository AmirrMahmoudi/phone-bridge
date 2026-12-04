package com.phonebridge.gateway.security

import android.util.Base64
import org.json.JSONObject
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/** Per-connection AES-GCM channel with directional keys and monotonic replay counters. */
class SecureSession(pairingKey: ByteArray, challenge: ByteArray) {
    val sessionId: String = encode(challenge)
    val challenge: String = encode(challenge)
    var authenticated: Boolean = false

    private val inboundSequences = mutableMapOf("i2a" to 0L, "a2i" to 0L)
    private val outboundSequences = mutableMapOf("i2a" to 0L, "a2i" to 0L)
    private val keys = mapOf(
        "i2a" to deriveKey(pairingKey, challenge, "PhoneBridge/1/i2a"),
        "a2i" to deriveKey(pairingKey, challenge, "PhoneBridge/1/a2i")
    )

    companion object {
        fun newChallenge(): ByteArray = ByteArray(32).also(SecureRandom()::nextBytes)
        private const val TAG_BITS = 128

        private fun deriveKey(ikm: ByteArray, salt: ByteArray, info: String): ByteArray {
            val extract = Mac.getInstance("HmacSHA256").apply {
                init(SecretKeySpec(salt, "HmacSHA256"))
            }.doFinal(ikm)
            val expand = Mac.getInstance("HmacSHA256").apply {
                init(SecretKeySpec(extract, "HmacSHA256"))
            }
            return expand.doFinal(info.toByteArray(Charsets.UTF_8) + byteArrayOf(1))
        }

        private fun encode(value: ByteArray): String =
            Base64.encodeToString(value, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)

        private fun decode(value: String): ByteArray =
            Base64.decode(value, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)
    }

    @Synchronized
    fun seal(plaintext: String, direction: String): JSONObject? {
        val key = keys[direction] ?: return null
        val sequence = (outboundSequences[direction] ?: 0L) + 1L
        outboundSequences[direction] = sequence
        val nonce = ByteArray(12).also(SecureRandom()::nextBytes)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(TAG_BITS, nonce))
        cipher.updateAAD(aad(direction, sequence))
        val ciphertext = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
        return JSONObject()
            .put("type", "SECURE_FRAME")
            .put("version", 1)
            .put("sessionId", sessionId)
            .put("direction", direction)
            .put("sequence", sequence)
            .put("nonce", encode(nonce))
            .put("ciphertext", encode(ciphertext))
    }

    @Synchronized
    fun open(packet: JSONObject, expectedDirection: String): String? {
        if (packet.optString("type") != "SECURE_FRAME" || packet.optInt("version") != 1) return null
        if (packet.optString("sessionId") != sessionId || packet.optString("direction") != expectedDirection) return null
        val sequence = packet.optLong("sequence", -1L)
        if (sequence <= (inboundSequences[expectedDirection] ?: 0L)) return null
        return try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(
                Cipher.DECRYPT_MODE,
                SecretKeySpec(keys[expectedDirection] ?: return null, "AES"),
                GCMParameterSpec(TAG_BITS, decode(packet.getString("nonce")))
            )
            cipher.updateAAD(aad(expectedDirection, sequence))
            val plaintext = cipher.doFinal(decode(packet.getString("ciphertext")))
            if (sequence <= (inboundSequences[expectedDirection] ?: 0L)) return null
            inboundSequences[expectedDirection] = sequence
            String(plaintext, Charsets.UTF_8)
        } catch (_: Exception) {
            null
        }
    }

    private fun aad(direction: String, sequence: Long): ByteArray =
        "PhoneBridge/1/$sessionId/$direction/$sequence".toByteArray(Charsets.UTF_8)
}
