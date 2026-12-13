package com.joshc.netlock.dns

/**
 * IPv4 + UDP framing for the tunnel. Only DNS is routed into Netlock, so every
 * packet it sees is a single unfragmented UDP datagram.
 */
object Ipv4 {
    data class Udp4(
        val source: Int,
        val destination: Int,
        val sourcePort: Int,
        val destPort: Int,
        val payload: ByteArray
    )

    fun address(text: String): Int {
        val parts = text.split(".")
        if (parts.size != 4) return 0
        var value = 0
        for (part in parts) {
            val octet = part.toIntOrNull() ?: return 0
            if (octet !in 0..255) return 0
            value = (value shl 8) or octet
        }
        return value
    }

    fun bytes(address: Int): ByteArray = byteArrayOf(
        ((address ushr 24) and 0xFF).toByte(),
        ((address ushr 16) and 0xFF).toByte(),
        ((address ushr 8) and 0xFF).toByte(),
        (address and 0xFF).toByte()
    )

    fun parse(packet: ByteArray, length: Int): Udp4? {
        if (length < 28) return null
        if ((packet[0].toInt() and 0xF0) != 0x40) return null

        val header = (packet[0].toInt() and 0x0F) * 4
        if (header < 20 || length < header + 8) return null

        val total = be16(packet, 2)
        if (total < header + 8 || total > length) return null
        if ((be16(packet, 6) and 0x3FFF) != 0) return null

        val protocol = packet[9].toInt() and 0xFF
        if (protocol != 17) return null

        val sourcePort = be16(packet, header)
        val destPort = be16(packet, header + 2)
        val udpLength = be16(packet, header + 4)
        if (udpLength < 8 || header + udpLength > total) return null

        return Udp4(
            source = be32(packet, 12),
            destination = be32(packet, 16),
            sourcePort = sourcePort,
            destPort = destPort,
            payload = packet.copyOfRange(header + 8, header + udpLength)
        )
    }

    /** A UDP datagram from the tunnel's DNS server back to the client. */
    fun datagram(
        payload: ByteArray,
        source: Int,
        sourcePort: Int,
        destination: Int,
        destinationPort: Int
    ): ByteArray {
        val udpLength = 8 + payload.size
        val total = 20 + udpLength
        val packet = ByteArray(total)

        packet[0] = 0x45
        packet[1] = 0
        put16(packet, 2, total)
        put16(packet, 4, 0)
        put16(packet, 6, 0x4000)
        packet[8] = 64
        packet[9] = 17
        put16(packet, 10, 0)
        bytes(source).copyInto(packet, 12)
        bytes(destination).copyInto(packet, 16)
        put16(packet, 20, sourcePort)
        put16(packet, 22, destinationPort)
        put16(packet, 24, udpLength)
        put16(packet, 26, 0)
        payload.copyInto(packet, 28)

        put16(packet, 10, checksum(packet))
        return packet
    }

    private fun checksum(packet: ByteArray): Int {
        var sum = 0L
        var index = 0
        while (index + 1 < 20) {
            sum += ((packet[index].toInt() and 0xFF) shl 8) or (packet[index + 1].toInt() and 0xFF)
            index += 2
        }
        while ((sum shr 16) != 0L) {
            sum = (sum and 0xFFFF) + (sum shr 16)
        }
        return (sum.inv() and 0xFFFF).toInt()
    }

    fun be16(data: ByteArray, offset: Int): Int {
        if (offset + 1 >= data.size) return 0
        return ((data[offset].toInt() and 0xFF) shl 8) or (data[offset + 1].toInt() and 0xFF)
    }

    private fun be32(data: ByteArray, offset: Int): Int {
        if (offset + 3 >= data.size) return 0
        return ((data[offset].toInt() and 0xFF) shl 24) or
            ((data[offset + 1].toInt() and 0xFF) shl 16) or
            ((data[offset + 2].toInt() and 0xFF) shl 8) or
            (data[offset + 3].toInt() and 0xFF)
    }

    private fun put16(data: ByteArray, offset: Int, value: Int) {
        data[offset] = ((value ushr 8) and 0xFF).toByte()
        data[offset + 1] = (value and 0xFF).toByte()
    }
}
