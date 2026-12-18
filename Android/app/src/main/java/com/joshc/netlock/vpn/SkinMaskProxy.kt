package com.joshc.netlock.vpn

import android.content.Context
import android.util.Log
import com.joshc.netlock.skin.SkinCertificates
import com.joshc.netlock.skin.SkinDetector
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory

/**
 * Local HTTP proxy for the skin mask. Image responses are masked and all
 * other responses pass through. HTTPS is decrypted with a local certificate.
 */
class SkinMaskProxy(
    private val context: Context,
    private val protect: (Socket) -> Boolean
) {
    companion object {
        private const val TAG = "NetlockSkin"
        private const val MAX_HEAD = 64 * 1024
        private const val MAX_IMAGE = 16 * 1024 * 1024
    }

    private var server: ServerSocket? = null
    private var workers: ExecutorService? = null
    var port: Int = 0
        private set

    @Volatile
    private var running = false

    fun start(): Int {
        val socket = ServerSocket(0, 64, InetAddress.getByName("127.0.0.1"))
        server = socket
        running = true
        val pool = Executors.newCachedThreadPool()
        workers = pool
        Thread({
            while (running) {
                val client = try {
                    socket.accept()
                } catch (_: IOException) {
                    break
                }
                pool.execute {
                    try {
                        handleClient(client)
                    } catch (e: Throwable) {
                        Log.w(TAG, "proxy error: ${e.message}")
                    } finally {
                        try {
                            client.close()
                        } catch (_: IOException) {
                        }
                    }
                }
            }
        }, "netlock-skin-accept").start()
        port = socket.localPort
        return port
    }

    fun shutdown() {
        running = false
        try {
            server?.close()
        } catch (_: IOException) {
        }
        server = null
        workers?.shutdownNow()
        workers = null
    }

    private fun handleClient(client: Socket) {
        client.soTimeout = 25_000
        val input = BufferedInputStream(client.getInputStream())
        val output = BufferedOutputStream(client.getOutputStream())
        val head = readHead(input) ?: return
        val lines = head.split("\r\n")
        if (lines.isEmpty()) return
        val parts = lines[0].split(" ", limit = 3)
        if (parts.size < 3) return
        val method = parts[0]
        val target = parts[1]
        if (method.equals("CONNECT", true)) {
            val authority = parseAuthority(target, 443)
            val host = authority.first
            val port = authority.second
            output.write("HTTP/1.1 200 Connection established\r\n\r\n".toByteArray())
            output.flush()
            val tls: SSLSocket = try {
                val sslContext = SkinCertificates.contextFor(context, host)
                val socket = sslContext.socketFactory
                    .createSocket(client, host, port, true) as SSLSocket
                socket.useClientMode = false
                socket.soTimeout = 25_000
                socket.startHandshake()
                socket
            } catch (e: Throwable) {
                Log.w(TAG, "tls failed for $host: ${e.message}")
                return
            }
            try {
                handleRequest(
                    input = BufferedInputStream(tls.inputStream),
                    output = BufferedOutputStream(tls.outputStream),
                    host = host,
                    port = port,
                    tls = true,
                    firstHead = null
                )
            } finally {
                try {
                    tls.close()
                } catch (_: IOException) {
                }
            }
            return
        }
        val uri = try {
            URI(target)
        } catch (_: Throwable) {
            null
        }
        val host: String
        val port: Int
        val path: String
        if (uri != null && uri.host != null) {
            host = uri.host
            port = if (uri.port > 0) uri.port else 80
            path = (uri.rawPath ?: "/") + (uri.rawQuery?.let { "?$it" } ?: "")
        } else {
            val hostHeader = headerValue(lines.drop(1), "host") ?: return
            val authority = parseAuthority(hostHeader, 80)
            host = authority.first
            port = authority.second
            path = target
        }
        val request = lines.toMutableList()
        request[0] = "$method $path HTTP/1.1"
        handleRequest(input, output, host, port, false, request.joinToString("\r\n"))
    }

    private fun handleRequest(
        input: InputStream,
        output: OutputStream,
        host: String,
        port: Int,
        tls: Boolean,
        firstHead: String?
    ) {
        val head = firstHead ?: readHead(input) ?: return
        val lines = head.split("\r\n")
        if (lines.isEmpty()) return
        val parts = lines[0].split(" ", limit = 3)
        if (parts.size < 3) return
        val method = parts[0]
        val path = parts[1]
        val requestHeaders = lines.drop(1).filter { it.contains(":") }
        val requestBody = readRequestBody(input, requestHeaders)

        val upstream = try {
            connect(host, port, tls)
        } catch (e: Throwable) {
            output.write("HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            output.flush()
            return
        }
        try {
            val upOutput = BufferedOutputStream(upstream.getOutputStream())
            val builder = StringBuilder()
            builder.append("$method ").append(if (tls) path else path).append(" HTTP/1.1\r\n")
            for (line in requestHeaders) {
                val name = line.substringBefore(":").trim().lowercase()
                if (name == "connection" || name == "proxy-connection" ||
                    name == "accept-encoding" || name == "content-length"
                ) continue
                builder.append(line).append("\r\n")
            }
            if (requestBody.isNotEmpty()) {
                builder.append("Content-Length: ").append(requestBody.size).append("\r\n")
            }
            builder.append("Accept-Encoding: identity\r\n")
            builder.append("Connection: close\r\n\r\n")
            upOutput.write(builder.toString().toByteArray())
            if (requestBody.isNotEmpty()) upOutput.write(requestBody)
            upOutput.flush()

            val upInput = BufferedInputStream(upstream.getInputStream())
            val responseHead = readHead(upInput)
            if (responseHead == null) {
                output.write("HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
                output.flush()
                return
            }
            val respLines = responseHead.split("\r\n")
            if (respLines.isEmpty()) return
            val status = respLines[0]
            val headers = parseHeaders(respLines.drop(1))
            val contentType = headerPair(headers, "content-type")
            val contentRange = headerPair(headers, "content-range")
            val statusCode = status.split(" ").getOrNull(1)?.toIntOrNull() ?: 0
            val image = statusCode == 200 && contentRange == null &&
                contentType != null && contentType.lowercase().startsWith("image/") &&
                !contentType.lowercase().contains("gif") && !contentType.lowercase().contains("svg")
            if (image) {
                val body = readResponseBody(upInput, headers, MAX_IMAGE)
                if (body != null) {
                    val masked = try {
                        SkinDetector.maskBytes(body, contentType)
                    } catch (_: Throwable) {
                        null
                    }
                    val outBody = masked ?: body
                    sendBuffered(output, status, headers, outBody)
                    return
                }
            }
            // Pass the response through unchanged.
            val out = StringBuilder()
            out.append(status).append("\r\n")
            for (line in respLines.drop(1)) {
                val name = line.substringBefore(":").trim().lowercase()
                if (name == "connection" || name == "proxy-connection") continue
                out.append(line).append("\r\n")
            }
            if (headerPair(headers, "connection") == null) {
                // Upstream closes after this response because of our request.
            }
            out.append("Connection: close\r\n\r\n")
            output.write(out.toString().toByteArray())
            val buffer = ByteArray(16 * 1024)
            while (true) {
                val n = try {
                    upInput.read(buffer)
                } catch (_: IOException) {
                    -1
                }
                if (n <= 0) break
                output.write(buffer, 0, n)
            }
            output.flush()
        } finally {
            try {
                upstream.close()
            } catch (_: IOException) {
            }
        }
    }

    private fun connect(host: String, port: Int, tls: Boolean): Socket {
        val raw = Socket()
        protect(raw)
        raw.soTimeout = 25_000
        raw.connect(InetSocketAddress(host, port), 15_000)
        if (!tls) return raw
        val ssl = (SSLSocketFactory.getDefault() as SSLSocketFactory)
            .createSocket(raw, host, port, true) as SSLSocket
        ssl.soTimeout = 25_000
        ssl.startHandshake()
        return ssl
    }

    private fun sendBuffered(
        output: OutputStream,
        status: String,
        headers: List<Pair<String, String>>,
        body: ByteArray
    ) {
        val out = StringBuilder()
        out.append(status).append("\r\n")
        for ((name, value) in headers) {
            val lower = name.lowercase()
            if (lower == "content-length" || lower == "transfer-encoding" ||
                lower == "connection" || lower == "proxy-connection"
            ) continue
            out.append(name).append(": ").append(value).append("\r\n")
        }
        out.append("Content-Length: ").append(body.size).append("\r\n")
        out.append("Connection: close\r\n\r\n")
        output.write(out.toString().toByteArray())
        output.write(body)
        output.flush()
    }

    private fun readRequestBody(input: InputStream, headers: List<String>): ByteArray {
        val length = headerValue(headers, "content-length")?.trim()?.toIntOrNull() ?: 0
        if (length <= 0 || length > 4 * 1024 * 1024) return ByteArray(0)
        val buf = ByteArray(length)
        var read = 0
        while (read < length) {
            val n = input.read(buf, read, length - read)
            if (n < 0) break
            read += n
        }
        return if (read == length) buf else buf.copyOf(read)
    }

    private fun readResponseBody(
        input: InputStream,
        headers: List<Pair<String, String>>,
        max: Int
    ): ByteArray? {
        val te = headerPair(headers, "transfer-encoding")?.lowercase()
        if (te != null && te.contains("chunked")) return readChunked(input, max)
        val length = headerPair(headers, "content-length")?.trim()?.toLongOrNull()
        if (length == null || length < 0 || length > max) return null
        val buf = ByteArray(length.toInt())
        var read = 0
        while (read < buf.size) {
            val n = input.read(buf, read, buf.size - read)
            if (n < 0) return null
            read += n
        }
        return buf
    }

    private fun readChunked(input: InputStream, max: Int): ByteArray? {
        val out = ByteArrayOutputStream()
        while (true) {
            val line = readLine(input) ?: return null
            val size = line.substringBefore(";").trim().toLongOrNull(16) ?: return null
            if (size == 0L) {
                // Read trailing headers until an empty line.
                while (true) {
                    val trailer = readLine(input) ?: break
                    if (trailer.isEmpty()) break
                }
                return out.toByteArray()
            }
            if (size < 0 || out.size() + size > max) return null
            val chunk = ByteArray(size.toInt())
            var read = 0
            while (read < chunk.size) {
                val n = input.read(chunk, read, chunk.size - read)
                if (n < 0) return null
                read += n
            }
            out.write(chunk)
            readLine(input)
        }
    }

    private fun readHead(input: InputStream): String? {
        val out = ByteArrayOutputStream()
        var state = 0
        while (out.size() < MAX_HEAD) {
            val b = input.read()
            if (b < 0) return if (out.size() == 0) null else out.toString("UTF-8")
            out.write(b)
            state = when {
                b == '\r'.code && (state == 0 || state == 2) -> state + 1
                b == '\n'.code && (state == 1 || state == 3) -> state + 1
                else -> if (b == '\r'.code) 1 else 0
            }
            if (state == 4) {
                val text = out.toString("UTF-8")
                return text.substring(0, text.length - 4)
            }
        }
        return null
    }

    private fun readLine(input: InputStream): String? {
        val out = ByteArrayOutputStream()
        while (out.size() < 4096) {
            val b = input.read()
            if (b < 0) return if (out.size() == 0) null else out.toString("UTF-8").trimEnd('\r')
            if (b == '\n'.code) return out.toString("UTF-8").trimEnd('\r')
            out.write(b)
        }
        return null
    }

    private fun parseHeaders(lines: List<String>): List<Pair<String, String>> {
        val result = mutableListOf<Pair<String, String>>()
        for (line in lines) {
            val i = line.indexOf(':')
            if (i <= 0) continue
            result.add(line.substring(0, i).trim() to line.substring(i + 1).trim())
        }
        return result
    }

    private fun headerValue(headers: List<String>, name: String): String? {
        for (line in headers) {
            val i = line.indexOf(':')
            if (i <= 0) continue
            if (line.substring(0, i).trim().equals(name, true)) {
                return line.substring(i + 1).trim()
            }
        }
        return null
    }

    private fun headerPair(headers: List<Pair<String, String>>, name: String): String? {
        for ((key, value) in headers) {
            if (key.equals(name, true)) return value
        }
        return null
    }

    private fun parseAuthority(value: String, defaultPort: Int): Pair<String, Int> {
        val text = value.trim()
        if (text.startsWith("[")) {
            val end = text.indexOf(']')
            if (end > 0) {
                val host = text.substring(1, end)
                val rest = text.substring(end + 1)
                val port = if (rest.startsWith(":")) rest.substring(1).toIntOrNull() ?: defaultPort else defaultPort
                return host to port
            }
        }
        val i = text.lastIndexOf(':')
        if (i > 0 && text.indexOf(':') == i) {
            val port = text.substring(i + 1).toIntOrNull()
            if (port != null) return text.substring(0, i) to port
        }
        return text to defaultPort
    }
}
