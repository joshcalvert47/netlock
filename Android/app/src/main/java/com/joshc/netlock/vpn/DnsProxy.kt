package com.joshc.netlock.vpn

import android.os.ParcelFileDescriptor
import com.joshc.netlock.data.Sites
import com.joshc.netlock.dns.Dns
import com.joshc.netlock.dns.DohClient
import com.joshc.netlock.dns.DomainFilter
import com.joshc.netlock.dns.Ipv4
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.OutputStream
import java.util.concurrent.Executors

/**
 * The filter itself. The tunnel only routes DNS into here, so every packet is a
 * lookup: refused names are answered on the spot, everything else is resolved
 * through the encrypted upstream.
 */
class DnsProxy(
    private val tun: ParcelFileDescriptor,
    private val filter: DomainFilter,
    private val dohHost: String,
    private val dohAddress: Int
) : Thread("netlock-dns") {

    companion object {
        const val ENDPOINT = "https://family.cloudflare-dns.com/dns-query"
        const val FALLBACK = "1.1.1.3"
        private const val MAX_PACKET = 32767
    }

    private data class Client(val address: Int, val port: Int, val server: Int)

    @Volatile
    private var running = true

    private val workers = Executors.newFixedThreadPool(4)
    private val upstream = DohClient(ENDPOINT, FALLBACK)

    override fun run() {
        val input = FileInputStream(tun.fileDescriptor)
        val output = FileOutputStream(tun.fileDescriptor)
        val buffer = ByteArray(MAX_PACKET)

        while (running) {
            val length = try {
                input.read(buffer)
            } catch (error: IOException) {
                break
            }
            if (length <= 0 || !running) continue

            val datagram = Ipv4.parse(buffer, length) ?: continue
            val query = Dns.query(datagram.payload) ?: continue
            val client = Client(datagram.source, datagram.sourcePort, datagram.destination)
            handle(query, datagram.payload, client, output)
        }
    }

    private fun handle(question: Dns.Question, request: ByteArray, client: Client, output: OutputStream) {
        if (question.name == dohHost) {
            val answer = if (question.type == Dns.TYPE_AAAA) ByteArray(0) else Ipv4.bytes(dohAddress)
            deliver(Dns.reply(request, question, Dns.RCODE_OK, answer), client, output)
            return
        }

        val blocked = filter.blocks(question.name, Sites.current())
        FilterState.countQuery(blocked)
        if (blocked) {
            deliver(Dns.reply(request, question, Dns.RCODE_NXDOMAIN), client, output)
            return
        }

        workers.execute {
            val response = upstream.resolve(request)
            if (!running) return@execute

            // The query name was clean, but the answer can point at a blocked
            // host through a CNAME. Refuse it instead of leaking the address.
            val hidden = response?.let { body ->
                Dns.hasBlockedCname(body) { name -> filter.blocks(name, Sites.current()) }
            } ?: false

            if (hidden) {
                deliver(Dns.reply(request, question, Dns.RCODE_NXDOMAIN), client, output)
                return@execute
            }

            if (response != null) {
                deliver(response, client, output)
            } else {
                deliver(Dns.reply(request, question, Dns.RCODE_SERVFAIL), client, output)
            }
        }
    }

    private fun deliver(payload: ByteArray, client: Client, output: OutputStream) {
        if (!running) return
        val packet = Ipv4.datagram(
            payload = payload,
            source = client.server,
            sourcePort = 53,
            destination = client.address,
            destinationPort = client.port
        )
        synchronized(output) {
            try {
                output.write(packet)
            } catch (error: IOException) {
                // The tunnel is gone; the read loop will notice too.
            }
        }
    }

    fun shutdown() {
        running = false
        workers.shutdownNow()
        try {
            tun.close()
        } catch (error: IOException) {
            // Already closed.
        }
    }
}
