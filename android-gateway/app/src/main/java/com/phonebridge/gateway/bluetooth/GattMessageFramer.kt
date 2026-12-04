package com.phonebridge.gateway.bluetooth

import java.io.ByteArrayOutputStream

/** Splits application messages into ATT-sized, ordered BLE packets. */
internal object GattMessageFramer {
    private const val MAGIC_0 = 0x50
    private const val MAGIC_1 = 0x42
    private const val VERSION = 1
    private const val HEADER_SIZE = 6

    fun fragment(message: ByteArray, maxPacketSize: Int, messageId: Int): List<ByteArray> {
        require(message.isNotEmpty()) { "BLE message cannot be empty" }
        val chunkSize = maxPacketSize - HEADER_SIZE
        require(chunkSize > 0) { "ATT packet size is too small" }
        val count = (message.size + chunkSize - 1) / chunkSize
        require(count <= 255) { "BLE message exceeds the fragment limit" }

        return (0 until count).map { index ->
            val start = index * chunkSize
            val length = minOf(chunkSize, message.size - start)
            ByteArray(HEADER_SIZE + length).also { packet ->
                packet[0] = MAGIC_0.toByte()
                packet[1] = MAGIC_1.toByte()
                packet[2] = VERSION.toByte()
                packet[3] = messageId.toByte()
                packet[4] = index.toByte()
                packet[5] = count.toByte()
                System.arraycopy(message, start, packet, HEADER_SIZE, length)
            }
        }
    }

    class Assembler {
        private var activeId = -1
        private var expectedCount = 0
        private var nextIndex = 0
        private var output = ByteArrayOutputStream()

        @Synchronized
        fun accept(packet: ByteArray): ByteArray? {
            if (packet.size < 2 || packet[0].toInt() and 0xff != MAGIC_0 || packet[1].toInt() and 0xff != MAGIC_1) {
                return packet
            }
            if (packet.size < HEADER_SIZE || packet[2].toInt() and 0xff != VERSION) {
                reset()
                return null
            }

            val id = packet[3].toInt() and 0xff
            val index = packet[4].toInt() and 0xff
            val count = packet[5].toInt() and 0xff
            if (count == 0 || index >= count) {
                reset()
                return null
            }
            if (index == 0) {
                reset()
                activeId = id
                expectedCount = count
            }
            if (id != activeId || count != expectedCount || index != nextIndex) {
                reset()
                return null
            }

            output.write(packet, HEADER_SIZE, packet.size - HEADER_SIZE)
            nextIndex++
            if (nextIndex != expectedCount) return null
            val message = output.toByteArray()
            reset()
            return message
        }

        @Synchronized
        private fun reset() {
            activeId = -1
            expectedCount = 0
            nextIndex = 0
            output = ByteArrayOutputStream()
        }
    }
}
