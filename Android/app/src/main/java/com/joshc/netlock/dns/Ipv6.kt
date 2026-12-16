package com.joshc.netlock.dns

/**
 * The IPv6 side of the tunnel. An IPv6-only mobile network hands out an IPv6
 * resolver address, so the tunnel needs one too. Only plain UDP DNS is handled:
 * no extension headers, no fragments.
 */
object Ipv6 {

    const val HEADER = 40
    private const val UDP = 17

    data class Datagram(
        val source: ByteArray,
        val destination: ByteArray,
        val sourcePort: Int,
        val destinationPort: Int,
        val payload: ByteArray
    )

    fun parse(packet: ByteArray, length: Int): Datagram? {
        if (length < HEADER + 8) return null
        if ((packet[0].toInt() and 0xF0) != 0x60) return null

        val payloadLength = read16(packet, 4)
        if (payloadLength < 8) return null
        if (length < HEADER + payloadLength) return null

        val nextHeader = packet[6].toInt() and 0xFF
        // TCP, ICMP and extension headers are not DNS and are dropped.
        if (nextHeader != UDP) return null

        val source = packet.copyOfRange(8, 24)
        val destination = packet.copyOfRange(24, 40)
        val sourcePort = read16(packet, HEADER)
        val destinationPort = read16(packet, HEADER + 2)
        val payload = packet.copyOfRange(HEADER + 8, HEADER + payloadLength)
        return Datagram(source, destination, sourcePort, destinationPort, payload)
    }

    /** Wraps a DNS answer in an IPv6 UDP packet addressed back to the client. */
    fun datagram(
        source: ByteArray,
        destination: ByteArray,
        sourcePort: Int,
        destinationPort: Int,
        payload: ByteArray
    ): ByteArray {
        val packet = ByteArray(HEADER + 8 + payload.size)
        packet[0] = 0x60
        write16(packet, 4, 8 + payload.size)
        packet[6] = UDP.toByte()
        packet[7] = 64 // hop limit
        source.copyInto(packet, 8)
        destination.copyInto(packet, 24)

        write16(packet, HEADER, sourcePort)
        write16(packet, HEADER + 2, destinationPort)
        write16(packet, HEADER + 4, 8 + payload.size)
        // The checksum field stays zero until it is computed below.
        payload.copyInto(packet, HEADER + 8)

        val checksum = udpChecksum(packet, payload.size)
        write16(packet, HEADER + 6, checksum)
        return packet
    }

    /** The UDP checksum is mandatory over IPv6, unlike over IPv4. */
    private fun udpChecksum(packet: ByteArray, payloadSize: Int): Int {
        var sum = 0
        // The pseudo-header: source and destination plus the UDP length.
        for (index in 8 until 40 step 2) {
            sum += read16(packet, index)
        }
        sum += payloadSize + 8 // upper-layer packet length
        sum += UDP

        val udpLength = 8 + payloadSize
        for (index in HEADER until HEADER + udpLength step 2) {
            sum += read16(packet, index)
        }
        while (sum shr 16 != 0) {
            sum = (sum and 0xFFFF) + (sum shr 16)
        }
        return sum.inv() and 0xFFFF
    }

    private fun read16(bytes: ByteArray, offset: Int): Int {
        val high = bytes[offset].toInt() and 0xFF
        val low = if (offset + 1 < bytes.size) bytes[offset + 1].toInt() and 0xFF else 0
        return (high shl 8) or low
    }

    private fun write16(bytes: ByteArray, offset: Int, value: Int) {
        bytes[offset] = (value shr 8).toByte()
        bytes[offset + 1] = value.toByte()
    }
}
