package com.joshc.netlock.dns

import android.util.Log

import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.Socket
import java.net.URL
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLSocketFactory

/**
 * Encrypted DNS (DoH) to the filtering resolver. When HTTPS is blocked by the
 * network, it retries plain DNS against the same resolver IPs and then against
 * the DNS servers of the network under the tunnel, so the filter keeps working
 * on networks that only allow their own resolver. Every socket is protected, so
 * Netlock's own lookups never loop back into its tunnel.
 */
class DohClient(
    private val endpoint: String,
    private val fallbacks: List<InetAddress>,
    private val protectSocket: (Socket) -> Boolean = { false },
    private val protectDatagram: (DatagramSocket) -> Boolean = { false }
) {
    private companion object {
        const val TAG = "NetlockDoh"
        const val HTTPS_RETRY_MILLIS = 60_000L
    }

    /** HTTPS is skipped for a while after it fails, so pages load at once. */
    @Volatile
    private var httpsBlockedUntil = 0L

    fun resolve(query: ByteArray): ByteArray? {
        val now = System.currentTimeMillis()
        if (now >= httpsBlockedUntil) {
            overHttps(query)?.let { return it }
            httpsBlockedUntil = now + HTTPS_RETRY_MILLIS
        }
        return overUdp(query)
    }

    private fun overHttps(query: ByteArray): ByteArray? {
        var connection: HttpsURLConnection? = null
        return try {
            val https = URL(endpoint).openConnection() as HttpsURLConnection
            connection = https
            https.sslSocketFactory = ProtectingFactory(
                HttpsURLConnection.getDefaultSSLSocketFactory(),
                protectSocket
            )
            https.requestMethod = "POST"
            https.connectTimeout = 3000
            https.readTimeout = 5000
            https.doOutput = true
            https.useCaches = false
            https.setRequestProperty("Content-Type", "application/dns-message")
            https.setRequestProperty("Accept", "application/dns-message")
            https.outputStream.use { it.write(query) }

            if (https.responseCode != 200) {
                Log.w(TAG, "https code ${https.responseCode}")
                return null
            }
            val body = https.inputStream.use { it.readBytes() }
            if (body.size <= 12) null else body
        } catch (error: Exception) {
            Log.w(TAG, "https failed", error)
            null
        } finally {
            connection?.disconnect()
        }
    }

    /** Tries each fallback server in order, IPv4 first, then IPv6 and local. */
    private fun overUdp(query: ByteArray): ByteArray? {
        for (target in fallbacks) {
            overUdp(target, query)?.let { return it }
        }
        return null
    }

    private fun overUdp(target: InetAddress, query: ByteArray): ByteArray? {
        var socket: DatagramSocket? = null
        return try {
            val udp = DatagramSocket()
            socket = udp
            protectDatagram(udp)
            udp.soTimeout = 3000
            udp.send(DatagramPacket(query, query.size, target, 53))

            val buffer = ByteArray(4096)
            val packet = DatagramPacket(buffer, buffer.size)
            udp.receive(packet)
            buffer.copyOfRange(0, packet.length)
        } catch (error: Exception) {
            Log.w(TAG, "udp ${target.hostAddress} failed", error)
            null
        } finally {
            socket?.close()
        }
    }

    /** Wraps the platform TLS factory so each socket is excluded from the VPN. */
    private class ProtectingFactory(
        private val delegate: SSLSocketFactory,
        private val protect: (Socket) -> Boolean
    ) : SSLSocketFactory() {
        override fun getDefaultCipherSuites(): Array<String> = delegate.defaultCipherSuites
        override fun getSupportedCipherSuites(): Array<String> = delegate.supportedCipherSuites

        override fun createSocket(s: Socket, host: String, port: Int, autoClose: Boolean): Socket {
            val socket = delegate.createSocket(s, host, port, autoClose)
            protect(socket)
            return socket
        }

        override fun createSocket(host: String, port: Int): Socket {
            val socket = delegate.createSocket(host, port)
            protect(socket)
            return socket
        }

        override fun createSocket(
            host: String,
            port: Int,
            localHost: InetAddress,
            localPort: Int
        ): Socket {
            val socket = delegate.createSocket(host, port, localHost, localPort)
            protect(socket)
            return socket
        }

        override fun createSocket(host: InetAddress, port: Int): Socket {
            val socket = delegate.createSocket(host, port)
            protect(socket)
            return socket
        }

        override fun createSocket(
            address: InetAddress,
            port: Int,
            localAddress: InetAddress,
            localPort: Int
        ): Socket {
            val socket = delegate.createSocket(address, port, localAddress, localPort)
            protect(socket)
            return socket
        }
    }
}

/** The shared DoH endpoint, so the service and the proxy cannot drift apart. */
object DnsProxyUpstream {
    fun endpoint(): String = "https://family.cloudflare-dns.com/dns-query"
}
