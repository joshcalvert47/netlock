package com.joshc.netlock.vpn

import android.os.ParcelFileDescriptor
import android.util.Log
import com.joshc.netlock.data.Allowlist
import com.joshc.netlock.data.Keywords
import com.joshc.netlock.data.Sites
import com.joshc.netlock.dns.Dns
import com.joshc.netlock.dns.DohClient
import com.joshc.netlock.dns.DomainFilter
import com.joshc.netlock.dns.Ipv4
import com.joshc.netlock.dns.Ipv6
import com.joshc.netlock.dns.SafeSearch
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
    private val dohAddress: Int,
    private val dohAddress6: ByteArray,
    private val adultFilter: () -> Boolean = { true },
    private val gamblingFilter: () -> Boolean = { true },
    private val safeSearch: () -> Boolean = { true },
    private val upstream: DohClient = DohClient(
        ENDPOINT,
        listOf(java.net.InetAddress.getByName(FALLBACK))
    )
) : Thread("netlock-dns") {

    companion object {
        private const val TAG = "NetlockDns"
        const val ENDPOINT = "https://family.cloudflare-dns.com/dns-query"
        const val FALLBACK = "1.1.1.3"
        private const val MAX_PACKET = 32767
    }

    /** A client, plus the way its address family wraps an answer. */
    private data class Client(val port: Int, val wrap: (ByteArray) -> ByteArray)

    @Volatile
    private var running = true

    private val workers = Executors.newFixedThreadPool(4)

    override fun run() {
        val input = FileInputStream(tun.fileDescriptor)
        val output = FileOutputStream(tun.fileDescriptor)
        val buffer = ByteArray(MAX_PACKET)

        while (running) {
            val length = try {
                input.read(buffer)
            } catch (error: IOException) {
                Log.w(TAG, "read failed", error)
                break
            }
            if (length <= 0 || !running) continue

            // Both families are handled: an IPv6-only network gets an IPv6
            // resolver address from the tunnel.
            val v4 = Ipv4.parse(buffer, length)
            val v6 = if (v4 == null) Ipv6.parse(buffer, length) else null
            val payload = when {
                v4 != null -> v4.payload
                v6 != null -> v6.payload
                else -> continue
            }
            val query = Dns.query(payload) ?: continue
            val client = if (v4 != null) {
                Client(v4.sourcePort) { answer ->
                    Ipv4.datagram(
                        payload = answer,
                        source = v4.destination,
                        sourcePort = 53,
                        destination = v4.source,
                        destinationPort = v4.sourcePort
                    )
                }
            } else {
                val packet = v6!!
                Client(packet.sourcePort) { answer ->
                    Ipv6.datagram(
                        source = packet.destination,
                        destination = packet.source,
                        sourcePort = 53,
                        destinationPort = packet.sourcePort,
                        payload = answer
                    )
                }
            }
            try {
                handle(query, payload, client, output)
            } catch (error: Throwable) {
                Log.w(TAG, "query failed", error)
            }
        }
    }

    private fun handle(question: Dns.Question, request: ByteArray, client: Client, output: OutputStream) {
        if (question.name == dohHost) {
            // Answer both families here, so the app's own HTTPS connection never
            // needs the network's resolver.
            val answer = when (question.type) {
                Dns.TYPE_A -> Ipv4.bytes(dohAddress)
                Dns.TYPE_AAAA -> dohAddress6
                else -> ByteArray(0)
            }
            deliver(Dns.reply(request, question, Dns.RCODE_OK, answer), client, output)
            return
        }

        val allowed = Allowlist.active()
        val blocked = filter.blocks(question.name, Sites.current(), Keywords.current(), adultFilter(), allowed, gamblingFilter())
        FilterState.countQuery(blocked, question.name)
        if (blocked) {
            deliver(Dns.reply(request, question, Dns.RCODE_NXDOMAIN), client, output)
            return
        }

        val safeHost = if (safeSearch() &&
            (question.type == Dns.TYPE_A || question.type == Dns.TYPE_AAAA)
        ) SafeSearch.rewrite(question.name) else null

        workers.execute {
            if (safeHost != null) {
                val safeAddress = resolveAddress(request, safeHost, question.type)
                if (!running) return@execute
                if (safeAddress != null) {
                    deliver(Dns.reply(request, question, Dns.RCODE_OK, safeAddress), client, output)
                    return@execute
                }
                // The safe host did not answer; fall through to the normal lookup.
            }

            val response = try {
                upstream.resolve(request)
            } catch (error: Throwable) {
                Log.w(TAG, "upstream failed", error)
                null
            }
            if (!running) return@execute

            // The query name was clean, but the answer can point at a blocked
            // host through a CNAME. Refuse it instead of leaking the address.
            val hidden = response?.let { body ->
                Dns.hasBlockedCname(body) {
                    name -> filter.blocks(name, Sites.current(), Keywords.current(), adultFilter(), Allowlist.active(), gamblingFilter())
                }
            } ?: false

            if (hidden) {
                FilterState.countCnameBlock(question.name)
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

    /** Looks up the safe search host and returns its A or AAAA bytes, or null. */
    private fun resolveAddress(request: ByteArray, host: String, type: Int): ByteArray? {
        val id = Ipv4.be16(request, 0)
        val query = Dns.queryPacket(id, host, type)
        val response = try {
            upstream.resolve(query)
        } catch (error: Throwable) {
            Log.w(TAG, "safe search lookup failed", error)
            null
        } ?: return null
        return Dns.firstAddress(response, type)
    }

    private fun deliver(payload: ByteArray, client: Client, output: OutputStream) {
        if (!running) return
        val packet = try {
            client.wrap(payload)
        } catch (error: Throwable) {
            Log.w(TAG, "wrap failed", error)
            return
        }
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
