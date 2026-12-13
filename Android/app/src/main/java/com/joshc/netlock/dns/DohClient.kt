package com.joshc.netlock.dns

import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.URL
import javax.net.ssl.HttpsURLConnection

/**
 * Encrypted DNS (DoH) to the filtering resolver, with a plain-DNS retry to the
 * same resolver when HTTPS fails. The retry carries an IP literal, so it never
 * needs a lookup of its own.
 */
class DohClient(
    private val endpoint: String,
    private val fallbackAddress: String
) {
    fun resolve(query: ByteArray): ByteArray? = overHttps(query) ?: overUdp(query)

    private fun overHttps(query: ByteArray): ByteArray? {
        var connection: HttpsURLConnection? = null
        return try {
            val https = URL(endpoint).openConnection() as HttpsURLConnection
            connection = https
            https.requestMethod = "POST"
            https.connectTimeout = 4000
            https.readTimeout = 6000
            https.doOutput = true
            https.useCaches = false
            https.setRequestProperty("Content-Type", "application/dns-message")
            https.setRequestProperty("Accept", "application/dns-message")
            https.outputStream.use { it.write(query) }

            if (https.responseCode != 200) return null
            val body = https.inputStream.use { it.readBytes() }
            if (body.size <= 12) null else body
        } catch (error: Exception) {
            null
        } finally {
            connection?.disconnect()
        }
    }

    private fun overUdp(query: ByteArray): ByteArray? {
        var socket: DatagramSocket? = null
        return try {
            socket = DatagramSocket()
            socket.soTimeout = 5000
            val address = InetAddress.getByName(fallbackAddress)
            socket.send(DatagramPacket(query, query.size, address, 53))

            val buffer = ByteArray(4096)
            val packet = DatagramPacket(buffer, buffer.size)
            socket.receive(packet)
            buffer.copyOfRange(0, packet.length)
        } catch (error: Exception) {
            null
        } finally {
            socket?.close()
        }
    }
}
