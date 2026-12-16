package com.joshc.netlock.dns

/**
 * The slice of the DNS wire format Netlock needs: read the name a client asks
 * for, write a reply, and walk an upstream answer's CNAME chain.
 */
object Dns {
    data class Question(val id: Int, val name: String, val end: Int, val type: Int)

    const val TYPE_A = 1
    const val TYPE_CNAME = 5
    const val TYPE_AAAA = 28

    const val RCODE_OK = 0
    const val RCODE_SERVFAIL = 2
    const val RCODE_NXDOMAIN = 3

    fun query(data: ByteArray): Question? {
        if (data.size < 12) return null
        if ((data[2].toInt() and 0x80) != 0) return null
        if (Ipv4.be16(data, 4) < 1) return null

        var offset = 12
        val labels = ArrayList<String>()
        while (true) {
            if (offset >= data.size) return null
            val length = data[offset].toInt() and 0xFF

            if (length == 0) {
                offset += 1
                break
            }
            if ((length and 0xC0) != 0 || length > 63 ||
                offset + 1 + length > data.size || labels.size >= 32
            ) {
                return null
            }

            labels.add(String(data, offset + 1, length, Charsets.UTF_8))
            offset += 1 + length
        }

        if (offset + 4 > data.size) return null
        val name = labels.joinToString(".").lowercase()
        if (name.isEmpty()) return null

        return Question(
            id = Ipv4.be16(data, 0),
            name = name,
            end = offset + 4,
            type = Ipv4.be16(data, offset)
        )
    }

    /** A reply that echoes the question. `answer` is A (4) or AAAA (16) bytes. */
    fun reply(request: ByteArray, question: Question, rcode: Int, answer: ByteArray? = null): ByteArray {
        val body = answer ?: ByteArray(0)
        val response = request.copyOfRange(0, question.end)
        response[2] = (0x80 or (request[2].toInt() and 0x79)).toByte()
        response[3] = (0x80 or (rcode and 0x0F)).toByte()
        response[4] = 0
        response[5] = 1
        val hasAnswer = body.isNotEmpty()
        response[6] = 0
        response[7] = if (hasAnswer) 1 else 0
        for (index in 8..11) response[index] = 0

        if (hasAnswer) {
            val type = if (body.size == 16) TYPE_AAAA else TYPE_A
            val record = ByteArray(12 + body.size)
            record[0] = 0xC0.toByte()
            record[1] = 0x0C
            record[2] = ((type ushr 8) and 0xFF).toByte()
            record[3] = (type and 0xFF).toByte()
            record[4] = 0
            record[5] = 1
            record[6] = 0
            record[7] = 0
            record[8] = 0x01
            record[9] = 0x2C
            record[10] = ((body.size ushr 8) and 0xFF).toByte()
            record[11] = (body.size and 0xFF).toByte()
            body.copyInto(record, 12)
            return response + record
        }
        return response
    }

    /**
     * True when the answer points at a blocked host through a CNAME. A tracker
     * can hide behind a clean first-party name, so the query name alone is not
     * enough.
     */
    fun hasBlockedCname(response: ByteArray, blocked: (String) -> Boolean): Boolean {
        if (response.size < 12) return false
        val questions = Ipv4.be16(response, 4)
        val answers = Ipv4.be16(response, 6)
        if (answers <= 0) return false

        var offset = 12
        repeat(questions) {
            val parsed = nameAt(response, offset) ?: return false
            offset = parsed.second + 4
        }

        repeat(answers) {
            val parsed = nameAt(response, offset) ?: return false
            val afterName = parsed.second
            if (afterName + 10 > response.size) return false

            val type = Ipv4.be16(response, afterName)
            val length = Ipv4.be16(response, afterName + 8)
            val start = afterName + 10
            if (start + length > response.size) return false

            if (type == TYPE_CNAME) {
                val target = nameAt(response, start)
                if (target != null && blocked(target.first)) return true
            }
            offset = start + length
        }
        return false
    }

    /** Builds a plain lookup for `name`, for example to reach a safe search host. */
    fun queryPacket(id: Int, name: String, type: Int): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        fun put16(value: Int) {
            out.write((value ushr 8) and 0xFF)
            out.write(value and 0xFF)
        }
        put16(id)
        put16(0x0100) // recursion desired
        put16(1) // one question
        put16(0)
        put16(0)
        put16(0)
        for (label in name.split('.')) {
            val bytes = label.toByteArray(Charsets.UTF_8)
            if (bytes.isEmpty() || bytes.size > 63) continue
            out.write(bytes.size)
            out.write(bytes)
        }
        out.write(0)
        put16(type)
        put16(1)
        return out.toByteArray()
    }

    /** The first A or AAAA address in an answer, or null when there is none. */
    fun firstAddress(response: ByteArray, wantType: Int): ByteArray? {
        if (response.size < 12) return null
        val questions = Ipv4.be16(response, 4)
        val answers = Ipv4.be16(response, 6)
        if (answers <= 0) return null

        var offset = 12
        repeat(questions) {
            val parsed = nameAt(response, offset) ?: return null
            offset = parsed.second + 4
        }
        repeat(answers) {
            val parsed = nameAt(response, offset) ?: return null
            val afterName = parsed.second
            if (afterName + 10 > response.size) return null
            val type = Ipv4.be16(response, afterName)
            val length = Ipv4.be16(response, afterName + 8)
            val start = afterName + 10
            if (start + length > response.size) return null
            val size = if (type == TYPE_AAAA) 16 else 4
            if (type == wantType && length == size) {
                return response.copyOfRange(start, start + length)
            }
            offset = start + length
        }
        return null
    }

    /** A name, possibly compressed. Returns the name and the offset after it. */
    private fun nameAt(data: ByteArray, start: Int): Pair<String, Int>? {
        val labels = ArrayList<String>()
        var offset = start
        var next = start
        var first = true
        var jumps = 0

        while (true) {
            if (offset >= data.size) return null
            val length = data[offset].toInt() and 0xFF

            if (length == 0) {
                if (first) next = offset + 1
                break
            }

            if ((length and 0xC0) == 0xC0) {
                if (offset + 1 >= data.size) return null
                val pointer = Ipv4.be16(data, offset) and 0x3FFF
                if (first) next = offset + 2
                first = false
                if (jumps >= 32 || pointer >= data.size) return null
                jumps += 1
                offset = pointer
                continue
            }

            if (length > 63 || offset + 1 + length > data.size || labels.size >= 32) return null
            labels.add(String(data, offset + 1, length, Charsets.UTF_8))
            offset += 1 + length
            if (first) next = offset
        }

        return Pair(labels.joinToString(".").lowercase(), next)
    }
}
