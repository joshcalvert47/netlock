package com.joshc.netlock.dns

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class Ipv6Test {

    @Test
    fun readsAnIpv6UdpPacket() {
        val source = address(0xfd, 0x00, 1)
        val destination = address(0xfd, 0x00, 2)
        val payload = ByteArray(20) { 7 }
        val packet = Ipv6.datagram(source, destination, 53000, 53, payload)

        val parsed = Ipv6.parse(packet, packet.size)
        assertNotNull(parsed)
        assertEquals(53000, parsed!!.sourcePort)
        assertEquals(53, parsed.destinationPort)
        assertEquals(20, parsed.payload.size)
        assertEquals(0xfd, parsed.source[0].toInt() and 0xFF)
        assertEquals(0xfd, parsed.destination[0].toInt() and 0xFF)
    }

    @Test
    fun ignoresIpv4AndNonUdpTraffic() {
        val v4 = ByteArray(28)
        v4[0] = 0x45
        assertNull(Ipv6.parse(v4, v4.size))

        val packet = Ipv6.datagram(address(1, 0, 1), address(1, 0, 2), 1000, 53, ByteArray(8))
        packet[6] = 6 // TCP
        assertNull(Ipv6.parse(packet, packet.size))
    }

    @Test
    fun writesTheChecksumOverThePseudoHeader() {
        val packet = Ipv6.datagram(address(1, 0, 1), address(1, 0, 2), 53, 1000, ByteArray(24) { 3 })
        val checksum = ((packet[46].toInt() and 0xFF) shl 8) or (packet[47].toInt() and 0xFF)
        assertEquals(true, checksum != 0)
        // A checksum that verifies sums to 0xFFFF across the packet.
        var sum = 0
        for (index in 8 until packet.size step 2) {
            sum += ((packet[index].toInt() and 0xFF) shl 8) or (packet[index + 1].toInt() and 0xFF)
        }
        sum += 24 + 8 + 17
        while (sum shr 16 != 0) sum = (sum and 0xFFFF) + (sum shr 16)
        assertEquals(0xFFFF, sum)
    }

    @Test
    fun refusesATruncatedPacket() {
        val packet = Ipv6.datagram(address(1, 0, 1), address(1, 0, 2), 1, 53, ByteArray(12))
        assertNull(Ipv6.parse(packet, 20))
    }

    private fun address(vararg head: Int): ByteArray = ByteArray(16) { index ->
        if (index < head.size) head[index].toByte() else 0
    }
}
