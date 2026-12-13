package com.joshc.netlock.dns

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DnsTest {

    private fun name(text: String): ByteArray {
        val out = ArrayList<Byte>()
        for (label in text.split(".")) {
            out.add(label.length.toByte())
            label.toByteArray().forEach { out.add(it) }
        }
        out.add(0)
        return out.toByteArray()
    }

    /** A query header: QR clear, recursion desired. */
    private fun header(questions: Int, answers: Int): ByteArray = byteArrayOf(
        0x12, 0x34,
        0x01, 0x00,
        0, questions.toByte(),
        0, answers.toByte(),
        0, 0, 0, 0
    )

    private fun question(text: String): ByteArray =
        name(text) + byteArrayOf(0, 1, 0, 1)

    @Test
    fun parsesAQuestion() {
        val packet = header(1, 0) + question("shop.example.com")
        val parsed = Dns.query(packet)
        assertNotNull(parsed)
        assertEquals("shop.example.com", parsed!!.name)
        assertEquals(Dns.TYPE_A, parsed.type)
        assertEquals(packet.size, parsed.end)
    }

    @Test
    fun refusesToParseAResponse() {
        val packet = header(1, 0) + question("shop.example.com")
        packet[2] = 0x81.toByte()
        assertEquals(null, Dns.query(packet))
    }

    @Test
    fun buildsAnNxdomainReply() {
        val request = header(1, 0) + question("blocked.example")
        val parsed = Dns.query(request)!!
        val reply = Dns.reply(request, parsed, Dns.RCODE_NXDOMAIN)

        assertEquals(0x80 or 0x03, reply[3].toInt() and 0xFF)
        assertEquals(0, Ipv4.be16(reply, 6))
    }

    @Test
    fun buildsASynthesisedAnswer() {
        val request = header(1, 0) + question("family.cloudflare-dns.com")
        val parsed = Dns.query(request)!!
        val reply = Dns.reply(request, parsed, Dns.RCODE_OK, byteArrayOf(1, 1, 1, 3))

        assertEquals(1, Ipv4.be16(reply, 6))
        assertArrayEquals(byteArrayOf(1, 1, 1, 3), reply.copyOfRange(reply.size - 4, reply.size))
    }

    @Test
    fun findsABlockedCnameTarget() {
        val q = question("shop.example.com")
        val owner = byteArrayOf(0xC0.toByte(), 0x0C)
        val target = name("tracker.bad.net")

        // CNAME shop.example.com -> tracker.bad.net
        val cname = owner + byteArrayOf(0, 5, 0, 1, 0, 0, 0x01, 0x2C) +
            byteArrayOf(0, target.size.toByte()) + target

        // A tracker.bad.net -> 1.2.3.4, owner name points at the CNAME rdata.
        val rdataOffset = 12 + q.size + 10
        val addressOwner = byteArrayOf(
            (0xC0 or (rdataOffset shr 8)).toByte(),
            (rdataOffset and 0xFF).toByte()
        )
        val aRecord = addressOwner + byteArrayOf(0, 1, 0, 1, 0, 0, 0x01, 0x2C, 0, 4, 1, 2, 3, 4)

        val response = header(1, 2) + q + cname + aRecord

        assertTrue(Dns.hasBlockedCname(response) { it == "tracker.bad.net" })
        assertFalse(Dns.hasBlockedCname(response) { it == "other.example" })
    }

    @Test
    fun parsesAndBuildsTunnelPackets() {
        val query = header(1, 0) + question("example.com")
        val source = Ipv4.address("10.111.222.1")
        val server = Ipv4.address("10.111.222.2")

        val packet = Ipv4.datagram(query, server, 53, source, 5353)
        val parsed = Ipv4.parse(packet, packet.size)

        assertNotNull(parsed)
        assertEquals(53, parsed!!.sourcePort)
        assertEquals(5353, parsed.destPort)
        assertEquals(source, parsed.destination)
        assertArrayEquals(query, parsed.payload)
    }

    @Test
    fun ignoresFragmentsAndOtherProtocols() {
        val query = header(1, 0) + question("example.com")
        val packet = Ipv4.datagram(query, 0x0A6FDE02, 53, 0x0A6FDE01, 5353)
        assertEquals(null, Ipv4.parse(packet, 12))

        packet[9] = 6
        assertEquals(null, Ipv4.parse(packet, packet.size))
    }
}
